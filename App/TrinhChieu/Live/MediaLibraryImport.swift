import AppKit
import CoreModel
import Foundation
import LibraryStore
import MediaImport
import UniformTypeIdentifiers
import os

private let mediaImportLog = Logger(subsystem: "app.trinhchieu", category: "MediaImport")

/// Nhóm media do người dùng tạo ("Nền thờ phượng", "Thông báo"): lưu là thẻ (`MediaAssetInfo.tags`) có sẵn trong
/// `media/<mã>.json`, không đổi định dạng tệp. Nhóm chưa có media nào thì nhớ trong UserDefaults của máy.
enum MediaGroups {
    private static let emptyGroupsKey = "media.groups.empty"

    /// Tên nhóm gọn: bỏ khoảng trắng thừa, tối đa 40 ký tự. Rỗng: `nil`.
    static func normalized(_ name: String) -> String? {
        let collapsed = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.isEmpty ? nil : String(collapsed.prefix(40))
    }

    /// Mọi nhóm: thẻ của media cộng nhóm rỗng đã tạo, sắp theo tên.
    static func all(_ media: some Sequence<MediaAssetInfo>, empty: [String]) -> [String] {
        var names = Set(empty)
        for info in media {
            names.formUnion(info.tags)
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static var emptyGroups: [String] {
        get { UserDefaults.standard.stringArray(forKey: emptyGroupsKey) ?? [] }
        set { UserDefaults.standard.set(Array(Set(newValue)).sorted(), forKey: emptyGroupsKey) }
    }

    /// Lọc theo nhóm (`nil`: mọi media).
    static func filter(_ media: [MediaAssetInfo], group: String?) -> [MediaAssetInfo] {
        guard let group else { return media }
        return media.filter { $0.tags.contains(group) }
    }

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
    /// `group`: thêm vào nhóm này. Trả số tệp nhập được và tên các tệp lỗi.
    @discardableResult
    func importLibraryMedia(_ urls: [URL], group: String?) async -> (imported: Int, failed: [String]) {
        guard let library else { return (0, []) }
        let files = MediaGroups.mediaFiles(in: urls)
        var imported = 0
        var failed: [String] = []
        for file in files {
            do {
                var info = try await library.importMedia(from: file)
                if info.kind != .image, info.duration == nil, let url = library.mediaURL(info.id) {
                    if let result = await Self.probe(url, kind: info.kind) {
                        info = MediaProbe.apply(result, to: info)
                    }
                }
                if let group, !info.tags.contains(group) {
                    info.tags.append(group)
                }
                try await library.updateMediaInfo(info)
                imported += 1
            } catch {
                mediaImportLog.error("Không nhập được \(file.lastPathComponent, privacy: .public)")
                failed.append(file.lastPathComponent)
            }
        }
        if let group {
            MediaGroups.emptyGroups.removeAll { $0 == group }
        }
        return (imported, failed)
    }

    /// Hộp chọn tệp hoặc thư mục, chọn được nhiều.
    func chooseLibraryMedia(group: String?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image, .movie, .audio, .folder]
        panel.message = "Chọn ảnh, video, âm thanh hoặc cả thư mục"
        panel.prompt = "Nhập"
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { [weak self] in await self?.reportImport(urls, group: group) }
    }

    func reportImport(_ urls: [URL], group: String?) async {
        let result = await importLibraryMedia(urls, group: group)
        if !result.failed.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Hệ thống nhập được \(result.imported) tệp, \(result.failed.count) tệp lỗi"
            alert.informativeText = result.failed.prefix(10).joined(separator: "\n")
            alert.runModal()
        }
    }

    /// Đọc thời lượng cho video, âm thanh đã có trong thư viện mà chưa biết (để màn hình nhắc đếm thời gian còn lại
    /// của clip). Chạy nền, mỗi tệp có thời hạn.
    func probeMissingDurations() async {
        guard let library else { return }
        let missing = library.media.values.filter { $0.kind != .image && $0.duration == nil }
        for info in missing {
            guard let url = library.mediaURL(info.id), let result = await Self.probe(url, kind: info.kind),
                result.duration != nil
            else { continue }
            try? await library.updateMediaInfo(MediaProbe.apply(result, to: info))
        }
    }

    /// Thêm hoặc bỏ một media khỏi nhóm.
    func setMedia(_ id: MediaID, inGroup group: String, _ member: Bool) {
        guard let library, var info = library.media[id] else { return }
        if member {
            guard !info.tags.contains(group) else { return }
            info.tags.append(group)
        } else {
            info.tags.removeAll { $0 == group }
        }
        Task { try? await library.updateMediaInfo(info) }
    }

    /// Đổi tên nhóm ở mọi media.
    func renameMediaGroup(_ old: String, to new: String) {
        guard let library, let new = MediaGroups.normalized(new), new != old else { return }
        MediaGroups.emptyGroups = MediaGroups.emptyGroups.map { $0 == old ? new : $0 }
        let members = library.media.values.filter { $0.tags.contains(old) }
        Task {
            for var info in members {
                info.tags = info.tags.map { $0 == old ? new : $0 }
                var seen = Set<String>()
                info.tags = info.tags.filter { seen.insert($0).inserted }
                try? await library.updateMediaInfo(info)
            }
        }
    }

    /// Xoá nhóm (media vẫn còn trong thư viện).
    func deleteMediaGroup(_ name: String) {
        guard let library else { return }
        MediaGroups.emptyGroups.removeAll { $0 == name }
        let members = library.media.values.filter { $0.tags.contains(name) }
        Task {
            for var info in members {
                info.tags.removeAll { $0 == name }
                try? await library.updateMediaInfo(info)
            }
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
