import AppKit
import CoreModel
import Foundation
import LibraryStore
import MediaImport
import UniformTypeIdentifiers
import os

private let mediaImportLog = Logger(.media, "MediaImport")

/// Tệp media khi nhập vào thư viện (khung Media: kéo thả, nút Nhập…).
enum MediaFiles {
    /// Các tệp media trong danh sách đã chọn hay đã thả: thư mục thì lấy cả tệp con (tối đa 2.000 tệp), bỏ tệp ẩn và
    /// tệp không phải ảnh, video, âm thanh.
    static func mediaFiles(in urls: [URL], limit: Int = 2_000) -> [URL] {
        var result: [URL] = []
        let manager = FileManager.default
        for url in urls where url.isFileURL {
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                let enumerator = manager.enumerator(
                    at: url, includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let file = enumerator?.nextObject() as? URL, result.count < limit {
                    if MediaKind(fileExtension: file.pathExtension.lowercased()) != nil {
                        result.append(file)
                    }
                }
            } else if MediaKind(fileExtension: url.pathExtension.lowercased()) != nil {
                result.append(url)
            }
            if result.count >= limit { break }
        }
        return result
    }
}

extension AppEnvironment {
    /// Thời hạn đọc thời lượng, kích thước của một tệp (độ bền: tệp hỏng không làm treo).
    static let mediaProbeDeadline: Duration = .seconds(8)

    /// Nhập tệp và thư mục vào thư viện media (khung Media: kéo thả, nút Nhập…). Tệp đã có thì dùng bản có sẵn.
    /// `playlist`: thêm vào cuối danh sách phát này (T1.21). `role`: ngăn đang mở khi nhập (T1.23); ảnh, video nhập
    /// vào ngăn đó (ý bạn thắng ngăn gợi ý), âm thanh luôn ở ngăn Âm thanh. Trả số tệp nhập được, tên các tệp lỗi và
    /// mã các media đã nhập (theo thứ tự tệp).
    @discardableResult
    func importLibraryMedia(
        _ urls: [URL], playlist: UUID?, role: MediaRole? = nil
    ) async -> (imported: Int, failed: [String], ids: [MediaID]) {
        guard let library else { return (0, [], []) }
        // Duyệt thư mục ở nền: thả một thư mục lớn (hay trên ổ chậm) không làm đứng màn điều khiển (dò lỗi 25/12, G5).
        let files = await Task.detached(priority: .userInitiated) { MediaFiles.mediaFiles(in: urls) }.value
        var imported = 0
        var importedIDs: [MediaID] = []
        var failed: [String] = []
        for file in files {
            do {
                let info = try await library.importMedia(from: file)
                if info.kind != .image, info.duration == nil, let url = library.mediaURL(info.id),
                    let result = await Self.probe(url, kind: info.kind)
                {
                    // Áp lên bản mới nhất: bạn có thể đã xếp ngăn, gắn thẻ trong lúc dò tệp (dò lỗi 25/12, T34). Không
                    // dò thì không ghi lại: nhập lại tệp đã có không đè bản thư viện bằng bản chụp cũ (G37).
                    try await library.updateMediaInfo(MediaProbe.apply(result, to: library.media[info.id] ?? info))
                }
                imported += 1
                importedIDs.append(info.id)
            } catch {
                mediaImportLog.error("Không nhập được \(file.lastPathComponent, privacy: .public)")
                failed.append(file.lastPathComponent)
            }
        }
        if let playlist, !importedIDs.isEmpty {
            // Danh sách chưa có ngăn nhận ngăn đang mở (Phuoc 2026-12-29: mỗi ngăn danh sách riêng).
            let layer = role.map(PlaylistLayer.init(role:)) ?? .audio
            library.addMedia(importedIDs, toPlaylist: playlist, adopting: layer)
        }
        if let role {
            var change: [MediaID: MediaRole?] = [:]
            for id in importedIDs where library.media[id]?.kind != .audio {
                change[id] = .some(role)
            }
            do {
                try await library.setMediaRoles(change)
            } catch {
                let reason = String(describing: error)
                mediaImportLog.error(
                    "Không xếp được ngăn cho media vừa nhập: \(reason, privacy: .public)")
            }
        }
        // Tệp khác ngăn (âm thanh thả vào danh sách Nền…) sang danh sách cùng tên ở ngăn của nó.
        if let playlist, !importedIDs.isEmpty {
            await splitMediaPlaylists(only: [playlist])
        }
        return (imported, failed, importedIDs)
    }

    /// "Nhập ảnh mới…" của bảng chọn ảnh (TB.3, mẫu `design/looks.html`): chọn một ảnh, nhập vào ngăn `role`, trả
    /// media vừa nhập để dùng ngay. Huỷ hay lỗi thì `nil` (lỗi có hộp báo).
    func chooseAndImportImage(role: MediaRole?) async -> MediaAssetInfo? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.message = String(localized: "Chọn một ảnh để nhập vào thư viện")
        panel.prompt = String(localized: "Nhập")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let result = await importLibraryMedia([url], playlist: nil, role: role)
        guard let id = result.ids.first, let info = library?.media[id], info.kind == .image else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Hệ thống chưa nhập được ảnh này")
            alert.informativeText = String(
                localized: "Bạn thử ảnh PNG, JPEG hay HEIC khác, hoặc kiểm tra ổ chứa thư viện còn chỗ trống.")
            alert.runModal()
            return nil
        }
        return info
    }

    /// Thêm 6 Nền chuyển động dựng sẵn vào ngăn Nền (N7.2). Nền đã có (kể cả đã sửa) giữ nguyên.
    func addBuiltInGeneratedBackgrounds() async {
        guard let library else { return }
        do {
            let created = try await library.seedBuiltInGeneratedBackgrounds()
            mediaImportLog.info("Đã thêm \(created.count, privacy: .public) Nền chuyển động dựng sẵn")
        } catch {
            let reason = String(describing: error)
            mediaImportLog.error(
                "Không thêm được Nền chuyển động dựng sẵn: \(reason, privacy: .public)")
            let alert = NSAlert()
            alert.messageText = String(localized: "Hệ thống chưa thêm được Nền chuyển động dựng sẵn")
            alert.informativeText = String(localized: "Bạn kiểm tra ổ chứa thư viện còn chỗ trống rồi thử lại.")
            alert.runModal()
        }
    }

    /// Hộp chọn tệp hoặc thư mục, chọn được nhiều.
    func chooseLibraryMedia(playlist: UUID?, role: MediaRole? = nil) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image, .movie, .audio, .folder]
        panel.message = String(localized: "Chọn ảnh, video, âm thanh hoặc cả thư mục")
        panel.prompt = String(localized: "Nhập")
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { [weak self] in await self?.reportImport(urls, playlist: playlist, role: role) }
    }

    func reportImport(_ urls: [URL], playlist: UUID?, role: MediaRole? = nil) async {
        let result = await importLibraryMedia(urls, playlist: playlist, role: role)
        if !result.failed.isEmpty {
            let alert = NSAlert()
            alert.messageText = UIText.s(
                "Hệ thống nhập được %@ tệp, %@ tệp lỗi", "\(result.imported)", "\(result.failed.count)")
            alert.informativeText = result.failed.prefix(10).joined(separator: "\n")
            alert.runModal()
        }
    }

    /// Quét bù ở nền (T1.19 PR 3b): video, âm thanh đã có trong thư viện mà chưa biết thời lượng (để màn hình nhắc đếm
    /// thời gian còn lại của clip), hoặc video chưa biết có rãnh tiếng không (nhập trước T1.19; "Khi phát hết" tự chọn
    /// và ngăn gợi ý dựa vào nó). Ưu tiên thấp, mỗi tệp có thời hạn, nghỉ giữa hai tệp khi đang dưới tải họp
    /// (`MeetingLoad`) để nhường máy cho đầu ra và Zoom. Thiếu thời lượng làm trước.
    func probeMissingDurations() async {
        guard let library else { return }
        let missing = library.media.values.filter(\.needsProbe).sorted { lhs, rhs in
            (lhs.duration == nil ? 0 : 1, lhs.id.rawValue) < (rhs.duration == nil ? 0 : 1, rhs.id.rawValue)
        }
        var updated = 0
        for info in missing {
            if Task.isCancelled { return }
            await MeetingLoadProbe.shared.pauseIfUnderLoad()
            guard let url = library.mediaURL(info.id), let result = await Self.probe(url, kind: info.kind) else {
                continue
            }
            // Đọc lại bản mới nhất: bạn có thể vừa sửa media trong lúc quét.
            let current = library.media[info.id] ?? info
            let probed = MediaProbe.apply(result, to: current)
            guard probed != current else { continue }
            try? await library.updateMediaInfo(probed)
            updated += 1
        }
        if updated > 0 {
            mediaImportLog.info("Quét bù thông tin media: cập nhật \(updated, privacy: .public) tệp")
        }
    }

    /// Đọc thông tin tệp, quá hạn thì bỏ (không chờ tiếp tác vụ đọc dù nó chưa dừng).
    private static func probe(_ url: URL, kind: MediaKind) async -> MediaProbeResult? {
        let once = ProbeOnce()
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            Task.detached {
                once.resume(await MediaProbe.probe(url: url, kind: kind))
            }
            Task.detached {
                try? await Task.sleep(for: mediaProbeDeadline)
                once.resume(nil)
            }
        }
    }
}

/// Trả kết quả đúng một lần, cho lần đọc thông tin có thời hạn.
private final class ProbeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<MediaProbeResult?, Never>?

    func set(_ continuation: CheckedContinuation<MediaProbeResult?, Never>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func resume(_ value: MediaProbeResult?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
